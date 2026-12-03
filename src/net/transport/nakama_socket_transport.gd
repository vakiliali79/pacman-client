class_name NakamaSocketTransport
extends NetTransport
## Gameplay messages relayed through a Nakama realtime (relayed) match over
## WebSocket, JSON envelope, base64 payload. The Arena Server joins the match as
## a normal Nakama user and is the only authority; clients send only to the
## server presence and accept data only from it.
## Prototype for the transport comparison (docs/05 §5). No SDK dependency.

const OP_GAME := 1

var ws := WebSocketPeer.new()
var token: String = ""
var match_id: String = ""
var self_session: String = ""
var is_server := false
var server_session: String = ""         ## client side: the authority's session id
var _presences: Dictionary = {}         ## peer id -> presence dict
var _session_to_peer: Dictionary = {}
var _next_id := 2
var _cid := 0
var _pending_cids: Dictionary = {}
var _wire_sent := 0
var _wire_recv := 0
var _connected_emitted := false


## Blocking device authentication over HTTP. Returns the session token or "".
static func authenticate(host: String, port: int, server_key: String, device_id: String) -> String:
	var http := HTTPClient.new()
	if http.connect_to_host(host, port) != OK:
		return ""
	while http.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING]:
		http.poll()
		OS.delay_msec(2)
	var auth := "Basic " + Marshalls.utf8_to_base64(server_key + ":")
	var body := JSON.stringify({"id": device_id})
	http.request(HTTPClient.METHOD_POST, "/v2/account/authenticate/device?create=true", ["Authorization: " + auth, "Content-Type: application/json"], body)
	while http.get_status() == HTTPClient.STATUS_REQUESTING:
		http.poll()
		OS.delay_msec(2)
	var resp := PackedByteArray()
	while http.get_status() == HTTPClient.STATUS_BODY:
		http.poll()
		resp.append_array(http.read_response_body_chunk())
		OS.delay_msec(1)
	var data: Variant = JSON.parse_string(resp.get_string_from_utf8())
	return str(data.get("token", "")) if typeof(data) == TYPE_DICTIONARY else ""


func open(host: String, port: int, session_token: String) -> Error:
	token = session_token
	ws.inbound_buffer_size = 1 << 20
	ws.outbound_buffer_size = 1 << 20
	return ws.connect_to_url("ws://%s:%d/ws?lang=en&status=false&token=%s" % [host, port, token])


func wait_open(timeout_ms: int = 5000) -> bool:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		ws.poll()
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			return true
		OS.delay_msec(2)
	return false


## Server: create the relayed match. Blocks until the id is known.
func create_match() -> String:
	is_server = true
	var resp := _request({"match_create": {}})
	if resp.has("match"):
		match_id = resp["match"]["match_id"]
		self_session = resp["match"]["self"]["session_id"]
	return match_id


## Client: join the match whose authority has session `authority_session`.
func join_match(id: String, authority_session: String) -> bool:
	match_id = id
	server_session = authority_session
	var resp := _request({"match_join": {"match_id": id}})
	if not resp.has("match"):
		return false
	self_session = resp["match"]["self"]["session_id"]
	for p: Dictionary in resp["match"].get("presences", []):
		if p["session_id"] == server_session:
			_presences[SERVER_PEER] = p
	return _presences.has(SERVER_PEER)


func _request(msg: Dictionary, timeout_ms: int = 5000) -> Dictionary:
	_cid += 1
	var cid := str(_cid)
	msg["cid"] = cid
	_send_text(JSON.stringify(msg))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < timeout_ms:
		ws.poll()
		while ws.get_available_packet_count() > 0:
			var pkt := ws.get_packet()
			_wire_recv += pkt.size()
			var data: Variant = JSON.parse_string(pkt.get_string_from_utf8())
			if typeof(data) == TYPE_DICTIONARY and data.get("cid", "") == cid:
				return data
			if typeof(data) == TYPE_DICTIONARY:
				_pending_cids[Time.get_ticks_usec()] = data   # keep presence events for poll()
		OS.delay_msec(1)
	return {}


func poll() -> Array:
	var out: Array = []
	if not is_server and not _connected_emitted and _presences.has(SERVER_PEER):
		_connected_emitted = true
		out.append([EV_CONNECT, SERVER_PEER, PackedByteArray()])
	ws.poll()
	var queued: Array = _pending_cids.values()
	_pending_cids.clear()
	while ws.get_available_packet_count() > 0:
		var pkt := ws.get_packet()
		_wire_recv += pkt.size()
		var data: Variant = JSON.parse_string(pkt.get_string_from_utf8())
		if typeof(data) == TYPE_DICTIONARY:
			queued.append(data)
	for data: Dictionary in queued:
		if data.has("match_data"):
			var md: Dictionary = data["match_data"]
			var sid: String = md.get("presence", {}).get("session_id", "")
			if not is_server and sid != server_session:
				continue   # only the authority may send gameplay data to clients
			var peer: int = SERVER_PEER if not is_server else _session_to_peer.get(sid, -1)
			if peer == -1:
				continue
			var bytes := Marshalls.base64_to_raw(md.get("data", ""))
			_count_recv(bytes)
			out.append([EV_PACKET, peer, bytes])
		elif data.has("match_presence_event"):
			var ev: Dictionary = data["match_presence_event"]
			for p: Dictionary in ev.get("joins", []):
				if is_server and p["session_id"] != self_session and not _session_to_peer.has(p["session_id"]):
					var id := _next_id
					_next_id += 1
					_session_to_peer[p["session_id"]] = id
					_presences[id] = p
					out.append([EV_CONNECT, id, PackedByteArray()])
			for p: Dictionary in ev.get("leaves", []):
				if is_server and _session_to_peer.has(p["session_id"]):
					var id: int = _session_to_peer[p["session_id"]]
					_session_to_peer.erase(p["session_id"])
					_presences.erase(id)
					out.append([EV_DISCONNECT, id, PackedByteArray()])
				elif not is_server and p["session_id"] == server_session:
					out.append([EV_DISCONNECT, SERVER_PEER, PackedByteArray()])
	if ws.get_ready_state() == WebSocketPeer.STATE_CLOSED and not is_server and _connected_emitted:
		_connected_emitted = false
		out.append([EV_DISCONNECT, SERVER_PEER, PackedByteArray()])
	return out


func send(peer: int, bytes: PackedByteArray, reliable: bool) -> void:
	var p: Dictionary = _presences.get(peer, {})
	if p.is_empty():
		return
	_count_send(bytes)
	_send_text(JSON.stringify({"match_data_send": {
		"match_id": match_id, "op_code": str(OP_GAME),
		"data": Marshalls.raw_to_base64(bytes),
		"presences": [{"user_id": p["user_id"], "session_id": p["session_id"], "username": p.get("username", "")}],
		"reliable": reliable}}))


func _send_text(text: String) -> void:
	var b := text.to_utf8_buffer()
	_wire_sent += b.size()
	ws.send_text(text)


func flush() -> void:
	ws.poll()


static var _graveyard: Array = []


## Simulates a phone losing signal: the socket stays open but is never read or
## written again (no WebSocket pongs), so Nakama must detect it by timeout.
func drop_silently() -> void:
	_graveyard.append(ws)
	ws = WebSocketPeer.new()


func close() -> void:
	ws.close()


## WebSocket frame payload bytes (JSON). TCP/IP headers not included.
func wire_bytes() -> Dictionary:
	return {"sent": _wire_sent, "recv": _wire_recv}
