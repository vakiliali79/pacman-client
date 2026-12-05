class_name UdpTransport
extends NetTransport
## Custom protocol over raw UDP (PacketPeerUDP). Minimal reliability layer:
## reliable messages carry a u32 sequence, are delivered in order, acknowledged
## cumulatively and resent until acked. Unreliable messages are sent as-is.
## Header: u8 kind [+ u32 seq]. Connection = first packet from an address;
## disconnect = 5 s of silence or an explicit BYE.

const K_UNREL := 0
const K_REL := 1
const K_ACK := 2
const K_KEEPALIVE := 3
const K_BYE := 4
const TIMEOUT_MS := 5000
const KEEPALIVE_MS := 500
const RTO_MIN_MS := 100


class Conn:
	var id: int
	var sock: PacketPeerUDP
	var send_seq: int = 1
	var pending: Dictionary = {}     # seq -> [bytes, last_send_ms]
	var recv_expected: int = 1
	var recv_buffer: Dictionary = {} # seq -> payload
	var last_recv_ms: int = 0
	var last_send_ms: int = 0
	var srtt: int = 100
	var resends: int = 0


var is_server := false
var _server := UDPServer.new()
var _conns: Dictionary = {}   # id -> Conn
var _next_id := 2
var _wire_sent := 0
var _wire_recv := 0
var _client_connected := false


func listen(port: int) -> Error:
	is_server = true
	return _server.listen(port)


func connect_to(address: String, port: int) -> Error:
	var c := Conn.new()
	c.id = SERVER_PEER
	c.sock = PacketPeerUDP.new()
	var err := c.sock.connect_to_host(address, port)
	c.last_recv_ms = Time.get_ticks_msec()
	_conns[SERVER_PEER] = c
	_raw_send(c, PackedByteArray([K_KEEPALIVE]))   # opens the "connection"
	return err


func poll() -> Array:
	var out: Array = []
	var now := Time.get_ticks_msec()
	if is_server:
		_server.poll()
		while _server.is_connection_available():
			var c := Conn.new()
			c.id = _next_id
			_next_id += 1
			c.sock = _server.take_connection()
			c.last_recv_ms = now
			_conns[c.id] = c
			out.append([EV_CONNECT, c.id, PackedByteArray()])
	for c: Conn in _conns.values():
		while c.sock.get_available_packet_count() > 0:
			var pkt := c.sock.get_packet()
			if pkt.is_empty():
				continue
			_wire_recv += pkt.size()
			c.last_recv_ms = now
			if not is_server and not _client_connected:
				_client_connected = true
				out.append([EV_CONNECT, c.id, PackedByteArray()])
			_handle(c, pkt, out)
		# retransmit
		for seq: int in c.pending:
			var entry: Array = c.pending[seq]
			if now - int(entry[1]) >= maxi(RTO_MIN_MS, c.srtt * 3 / 2):
				_raw_send(c, entry[0])
				entry[1] = now
				c.resends += 1
		if now - c.last_send_ms >= KEEPALIVE_MS:
			_raw_send(c, PackedByteArray([K_KEEPALIVE]))
		if now - c.last_recv_ms > TIMEOUT_MS:
			_conns.erase(c.id)
			out.append([EV_DISCONNECT, c.id, PackedByteArray()])
	return out


func _handle(c: Conn, pkt: PackedByteArray, out: Array) -> void:
	var kind := pkt[0]
	match kind:
		K_UNREL:
			var payload := pkt.slice(1)
			_count_recv(payload)
			out.append([EV_PACKET, c.id, payload])
		K_REL:
			var seq := pkt.decode_u32(1)
			if seq >= c.recv_expected and not c.recv_buffer.has(seq):
				c.recv_buffer[seq] = pkt.slice(5)
			while c.recv_buffer.has(c.recv_expected):
				var payload: PackedByteArray = c.recv_buffer[c.recv_expected]
				c.recv_buffer.erase(c.recv_expected)
				c.recv_expected += 1
				_count_recv(payload)
				out.append([EV_PACKET, c.id, payload])
			var ack := PackedByteArray([K_ACK, 0, 0, 0, 0])
			ack.encode_u32(1, c.recv_expected - 1)
			_raw_send(c, ack)
		K_ACK:
			var upto := pkt.decode_u32(1)
			var now := Time.get_ticks_msec()
			for seq: int in c.pending.keys():
				if seq <= upto:
					c.srtt = (c.srtt * 7 + (now - int(c.pending[seq][1]))) / 8
					c.pending.erase(seq)
		K_BYE:
			_conns.erase(c.id)
			out.append([EV_DISCONNECT, c.id, PackedByteArray()])


func send(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
	var c: Conn = _conns.get(peer)
	if c == null:
		return
	_count_send(bytes)
	if reliable:
		var pkt := PackedByteArray([K_REL, 0, 0, 0, 0])
		pkt.encode_u32(1, c.send_seq)
		pkt.append_array(bytes)
		c.pending[c.send_seq] = [pkt, Time.get_ticks_msec()]
		c.send_seq += 1
		_raw_send(c, pkt)
	else:
		var pkt := PackedByteArray([K_UNREL])
		pkt.append_array(bytes)
		_raw_send(c, pkt)


func _raw_send(c: Conn, pkt: PackedByteArray) -> void:
	c.sock.put_packet(pkt)
	c.last_send_ms = Time.get_ticks_msec()
	_wire_sent += pkt.size()


func disconnect_peer(peer: int) -> void:
	var c: Conn = _conns.get(peer)
	if c:
		_raw_send(c, PackedByteArray([K_BYE]))
		_conns.erase(peer)


func drop_silently() -> void:
	for c: Conn in _conns.values():
		c.sock.close()
	_conns.clear()


func close() -> void:
	for id: int in _conns.keys():
		disconnect_peer(id)
	_server.stop()


func flush() -> void:
	pass


func resend_count() -> int:
	var n := 0
	for c: Conn in _conns.values():
		n += c.resends
	return n


## UDP payload bytes incl. our header (add 28 bytes IPv4+UDP per packet for IP-level).
func wire_bytes() -> Dictionary:
	return {"sent": _wire_sent, "recv": _wire_recv}
