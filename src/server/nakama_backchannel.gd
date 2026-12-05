class_name NakamaBackchannel
extends RefCounted
## Arena Server -> Nakama server-to-server calls (heartbeat, match ended).
## Non-blocking HTTPClient polled from the server loop; one request in flight.
## Authenticated with Nakama's runtime http_key over the private network.

var host: String
var port: int
var http_key: String
var http := HTTPClient.new()
var queue: Array = []          ## [rpc_id, body]
var in_flight := false
var last_ok_ms := 0
var failures := 0
var last_response := ""


func _init(h: String, p: int, key: String) -> void:
	host = h
	port = p
	http_key = key


func call_rpc(rpc_id: String, body: Dictionary) -> void:
	# Heartbeats replace older queued heartbeats (only the newest matters).
	if rpc_id == "arena_server_heartbeat":
		queue = queue.filter(func(q: Array) -> bool: return q[0] != rpc_id)
	queue.append([rpc_id, JSON.stringify(body)])


func poll() -> void:
	http.poll()
	var st := http.get_status()
	if st in [HTTPClient.STATUS_DISCONNECTED, HTTPClient.STATUS_CONNECTION_ERROR, HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CANT_RESOLVE, HTTPClient.STATUS_TLS_HANDSHAKE_ERROR]:
		if in_flight:
			failures += 1
			in_flight = false
		if not queue.is_empty():
			http.close()
			http.connect_to_host(host, port)
		return
	if st == HTTPClient.STATUS_CONNECTED and not in_flight and not queue.is_empty():
		var q: Array = queue.pop_front()
		var path := "/v2/rpc/%s?http_key=%s&unwrap=true" % [q[0], http_key.uri_encode()]
		http.request(HTTPClient.METHOD_POST, path, ["Content-Type: application/json"], q[1])
		in_flight = true
		last_response = ""
	elif st == HTTPClient.STATUS_BODY:
		last_response += http.read_response_body_chunk().get_string_from_utf8()
	elif st == HTTPClient.STATUS_CONNECTED and in_flight:
		in_flight = false
		if http.get_response_code() == 200:
			last_ok_ms = Time.get_ticks_msec()
			failures = 0
		else:
			failures += 1
			push_warning("nakama rpc failed: %d %s" % [http.get_response_code(), last_response])
