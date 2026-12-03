class_name EnetTransport
extends NetTransport
## Godot ENet (low-level ENetConnection, no SceneMultiplayer/RPC).
## Channel 0 reliable ordered, channel 1 unreliable unsequenced.

var host := ENetConnection.new()
var _peers: Dictionary = {}     # id -> ENetPacketPeer
var _next_id := 2
var is_server := false
var _server_peer: ENetPacketPeer
var _wire_sent := 0
var _wire_recv := 0


func listen(port: int, max_peers: int = 512, dtls: TLSOptions = null) -> Error:
	is_server = true
	var err := host.create_host_bound("*", port, max_peers, 2)
	if err == OK and dtls != null:
		err = host.dtls_server_setup(dtls)
	return err


## dtls_hostname != "" enables DTLS (encrypted ENet). Prototype accepts a
## self-signed certificate; production pins the server certificate.
func connect_to(address: String, port: int, dtls_hostname: String = "", dtls: TLSOptions = null) -> Error:
	var err := host.create_host(1, 2)
	if err != OK:
		return err
	if dtls_hostname != "":
		err = host.dtls_client_setup(dtls_hostname, dtls)
		if err != OK:
			return err
	_server_peer = host.connect_to_host(address, port, 2)
	return OK if _server_peer != null else FAILED


## Self-signed certificate for DTLS tests (generated at start-up).
static func self_signed_server_options() -> TLSOptions:
	var c := Crypto.new()
	var key := c.generate_rsa(2048)
	var cert := c.generate_self_signed_certificate(key, "CN=arena.local,O=PacmanArenaDev,C=XX")
	cert.save("user://dtls_dev_cert.crt")
	return TLSOptions.server(key, cert)


func poll() -> Array:
	var out: Array = []
	while true:
		var ev := host.service(0)
		var kind: int = ev[0]
		if kind == ENetConnection.EVENT_NONE or kind == ENetConnection.EVENT_ERROR:
			break
		var peer: ENetPacketPeer = ev[1]
		match kind:
			ENetConnection.EVENT_CONNECT:
				var id := SERVER_PEER
				if is_server:
					id = _next_id
					_next_id += 1
				peer.set_meta("id", id)
				peer.set_timeout(32, 3000, 6000)
				_peers[id] = peer
				out.append([EV_CONNECT, id, PackedByteArray()])
			ENetConnection.EVENT_DISCONNECT:
				var id: int = peer.get_meta("id", -1)
				_peers.erase(id)
				out.append([EV_DISCONNECT, id, PackedByteArray()])
			ENetConnection.EVENT_RECEIVE:
				var bytes := peer.get_packet()
				_count_recv(bytes)
				out.append([EV_PACKET, peer.get_meta("id", -1), bytes])
	_wire_sent += host.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	_wire_recv += host.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA)
	return out


func send(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
	var p: ENetPacketPeer = _peers.get(peer)
	if p == null:
		return
	_count_send(bytes)
	if reliable:
		p.send(0, bytes, ENetPacketPeer.FLAG_RELIABLE)
	else:
		p.send(1, bytes, ENetPacketPeer.FLAG_UNSEQUENCED)


func flush() -> void:
	host.flush()


func disconnect_peer(peer: int) -> void:
	var p: ENetPacketPeer = _peers.get(peer)
	if p:
		p.peer_disconnect_later()


## Simulates a vanished client (no goodbye packet): used by reconnection tests.
func drop_silently() -> void:
	host.destroy()


func close() -> void:
	for p: ENetPacketPeer in _peers.values():
		p.peer_disconnect_now()
	host.flush()
	host.destroy()


## ENet-level byte counts (ENet headers + acks; IP/UDP headers not included).
func wire_bytes() -> Dictionary:
	return {"sent": _wire_sent, "recv": _wire_recv}
