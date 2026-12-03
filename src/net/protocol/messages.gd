class_name NetMsg
## Binary gameplay protocol (little-endian, StreamPeerBuffer). Transport-agnostic:
## the same bytes travel over ENet, raw UDP or Nakama match data.

const HELLO := 1        ## C->S reliable: u16 protocol, str ticket
const WELCOME := 2      ## S->C reliable: u8 slot, u32 tick, bytes config, bytes level(tiles+items), bytes state
const INPUT := 3        ## C->S unreliable: u16 newest_seq, u8 n, n*(u16 seq, u8 dir)
const SNAPSHOT := 4     ## S->C unreliable: see encode_snapshot
const EVENTS := 5       ## S->C reliable: u32 tick, u8 n, n*(u8 type, u8 a, u16 b, u16 c)
const PING := 6         ## both: u32 client_ms
const PONG := 7         ## both: u32 client_ms
const MATCH_END := 8    ## S->C reliable: u8 reason, u8 n, n*(u8 slot, i32 score)
const REJECT := 9       ## S->C reliable: str reason

const INPUT_REDUNDANCY := 6


static func _buf() -> StreamPeerBuffer:
	var b := StreamPeerBuffer.new()
	b.big_endian = false
	return b


static func reader(bytes: PackedByteArray) -> StreamPeerBuffer:
	var b := _buf()
	b.data_array = bytes
	return b


static func hello(ticket: String) -> PackedByteArray:
	var b := _buf()
	b.put_u8(HELLO)
	b.put_u16(SimVersion.PROTOCOL_VERSION)
	b.put_utf8_string(ticket)
	return b.data_array


static func welcome(slot: int, sim: Simulation) -> PackedByteArray:
	var b := _buf()
	b.put_u8(WELCOME)
	b.put_u8(slot)
	b.put_u32(sim.state.tick)
	var cfg := sim.config.to_bytes()
	b.put_u16(cfg.size()); b.put_data(cfg)
	b.put_u16(sim.level.width); b.put_u16(sim.level.height)
	var lv := (sim.level.tiles + sim.level.items).compress(FileAccess.COMPRESSION_DEFLATE)
	b.put_u16(lv.size()); b.put_data(lv)
	var st := sim.state.serialize().compress(FileAccess.COMPRESSION_DEFLATE)
	b.put_u32(st.size()); b.put_data(st)
	return b.data_array


static func input(history: Array) -> PackedByteArray:
	## history: Array of [seq, dir], newest last
	var b := _buf()
	b.put_u8(INPUT)
	var n := mini(history.size(), INPUT_REDUNDANCY)
	b.put_u16(history[history.size() - 1][0] if n > 0 else 0)
	b.put_u8(n)
	for i in range(history.size() - n, history.size()):
		b.put_u16(history[i][0])
		b.put_u8(history[i][1])
	return b.data_array


## Quantised snapshot: positions are exact (tile + progress), not floats.
static func snapshot(sim: Simulation, ack_seq: int) -> PackedByteArray:
	var b := _buf()
	b.put_u8(SNAPSHOT)
	b.put_u32(sim.state.tick)
	b.put_u16(ack_seq)
	b.put_u8(sim.state.pacs.size())
	for p in sim.state.pacs:
		b.put_u8(p.tx); b.put_u8(p.ty); b.put_u16(p.prog)
		b.put_u8(p.dir | (p.want << 3) | ((1 if p.alive else 0) << 6) | ((1 if p.power_ticks > 0 else 0) << 7))
		b.put_32(p.score)
	b.put_u8(sim.state.ghosts.size())
	for g in sim.state.ghosts:
		b.put_u8(g.tx); b.put_u8(g.ty); b.put_u16(g.prog)
		b.put_u8(g.dir | (g.mode << 3))
	return b.data_array


static func events(tick: int, evs: Array[SimEvent]) -> PackedByteArray:
	var b := _buf()
	b.put_u8(EVENTS)
	b.put_u32(tick)
	b.put_u8(mini(evs.size(), 255))
	for i in mini(evs.size(), 255):
		var e := evs[i]
		b.put_u8(e.type); b.put_u8(e.a); b.put_u16(e.b); b.put_u16(e.c)
	return b.data_array


static func ping(kind: int, ms: int) -> PackedByteArray:
	var b := _buf()
	b.put_u8(kind)
	b.put_u32(ms & 0xFFFFFFFF)
	return b.data_array


static func match_end(sim: Simulation) -> PackedByteArray:
	var b := _buf()
	b.put_u8(MATCH_END)
	b.put_u8(sim.state.end_reason)
	b.put_u8(sim.state.pacs.size())
	for p in sim.state.pacs:
		b.put_u8(p.id); b.put_32(p.score)
	return b.data_array


static func reject(reason: String) -> PackedByteArray:
	var b := _buf()
	b.put_u8(REJECT)
	b.put_utf8_string(reason)
	return b.data_array
