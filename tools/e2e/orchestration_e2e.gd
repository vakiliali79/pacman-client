extends SceneTree
## End-to-end orchestration test (requirement A), driven by orchestration_e2e.py:
##   phase "play":  N users authenticate, open Nakama sockets, join the
##                  matchmaker, receive "match_ready" {host, port, ticket},
##                  connect to the allocated Arena Server over ENet, get WELCOME,
##                  receive snapshots; then call arena_get_active_match (reconnect
##                  lookup) and finally wait for a "match_aborted" notification
##                  (the driver kills the Arena Server meanwhile).
## Writes a JSON report to --out.

var args := {}
var users: Array = []   # dicts
var t0 := 0
var report := {}
var stage := "matchmaking"
var stage_t0 := 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	Engine.max_fps = 240
	var n := int(args.get("users", "8"))
	var nh: String = args.get("nakama-host", "127.0.0.1")
	var np := int(args.get("nakama-port", "7350"))
	t0 = Time.get_ticks_msec()
	for i in n:
		var tr := NakamaSocketTransport.new()
		var tok := NakamaSocketTransport.authenticate(nh, np, "defaultkey", "e2e-device-%d-%d" % [i, t0])
		if tok == "" or tr.open(nh, np, tok) != OK or not tr.wait_open():
			_fail("auth/socket failed for user %d" % i)
			return
		tr._request({"matchmaker_add": {"min_count": n, "max_count": n, "query": "*"}})
		users.append({"i": i, "nk": tr, "token": tok, "ready": {}, "enet": null, "welcome": false, "snaps": 0, "aborted": {}})
	stage_t0 = Time.get_ticks_msec()
	print("E2E users=%d queued" % n)


func _fail(msg: String) -> void:
	report["error"] = msg
	_write()
	quit(1)


func _write() -> void:
	report["elapsed_ms"] = Time.get_ticks_msec() - t0
	var text := JSON.stringify(report)
	print("E2E_REPORT " + text)
	if args.has("out"):
		FileAccess.open(args["out"], FileAccess.WRITE).store_string(text)


func _notifications(u: Dictionary) -> Array:
	var out: Array = []
	var tr: NakamaSocketTransport = u["nk"]
	tr.ws.poll()
	while tr.ws.get_available_packet_count() > 0:
		var d: Variant = JSON.parse_string(tr.ws.get_packet().get_string_from_utf8())
		if typeof(d) == TYPE_DICTIONARY and d.has("notifications"):
			for nt: Dictionary in d["notifications"].get("notifications", []):
				var content: Variant = JSON.parse_string(nt.get("content", "{}"))
				out.append([int(nt.get("code", 0)), content])
	return out


func _process(_d: float) -> bool:
	var now := Time.get_ticks_msec()
	for u: Dictionary in users:
		for nt: Array in _notifications(u):
			if nt[0] == 100 and u["ready"].is_empty():
				u["ready"] = nt[1]
				u["ready_ms"] = now - stage_t0
				var e := EnetTransport.new()
				e.connect_to(str(nt[1]["host"]), int(nt[1]["port"]))
				u["enet"] = e
			elif nt[0] == 101:
				u["aborted"] = nt[1]
				u["aborted_ms"] = now
		var e: EnetTransport = u["enet"]
		if e != null:
			for ev: Array in e.poll():
				if ev[0] == NetTransport.EV_CONNECT:
					e.send(NetTransport.SERVER_PEER, NetMsg.hello(str(u["ready"]["ticket"])), true)
				elif ev[0] == NetTransport.EV_PACKET:
					var t: int = (ev[2] as PackedByteArray)[0]
					if t == NetMsg.WELCOME:
						u["welcome"] = true
					elif t == NetMsg.SNAPSHOT:
						u["snaps"] += 1
					elif t == NetMsg.REJECT:
						u["rejected"] = true
			e.flush()
	match stage:
		"matchmaking":
			if users.all(func(u: Dictionary) -> bool: return u["snaps"] > 30):
				var servers := {}
				var ready_ms: Array = []
				for u: Dictionary in users:
					servers["%s:%s" % [u["ready"]["host"], u["ready"]["port"]]] = true
					ready_ms.append(u["ready_ms"])
				ready_ms.sort()
				report["matched_and_playing"] = true
				report["allocated_servers"] = servers.keys()
				report["match_id"] = users[0]["ready"]["match_id"]
				report["queue_to_match_ready_ms_max"] = ready_ms[-1]
				report["slots"] = users.map(func(u: Dictionary) -> int: return int(u["ready"]["slot"]))
				# reconnection lookup via RPC for user 0
				report["active_match_rpc"] = _rpc_active(users[0]["token"])
				print("E2E_PLAYING")
				stage = "await_abort"
				stage_t0 = now
			elif now - stage_t0 > 30000:
				_fail("timeout waiting for match")
				return true
		"await_abort":
			if FileAccess.file_exists(args.get("killed-flag", "")) and not report.has("kill_seen_ms"):
				report["kill_seen_ms"] = now
			if users.all(func(u: Dictionary) -> bool: return not u["aborted"].is_empty()):
				report["abort_reason"] = users[0]["aborted"].get("reason", "")
				if report.has("kill_seen_ms"):
					report["kill_to_abort_notice_ms"] = users.map(func(u: Dictionary) -> int: return int(u["aborted_ms"]) - int(report["kill_seen_ms"])).max()
				report["active_match_after_abort"] = _rpc_active(users[0]["token"])
				_write()
				quit(0)
				return true
			elif now - stage_t0 > 60000:
				_fail("timeout waiting for abort notification")
				return true
	return false


func _rpc_active(token: String) -> Dictionary:
	var http := HTTPClient.new()
	http.connect_to_host(args.get("nakama-host", "127.0.0.1"), int(args.get("nakama-port", "7350")))
	while http.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING]:
		http.poll(); OS.delay_msec(1)
	http.request(HTTPClient.METHOD_POST, "/v2/rpc/arena_get_active_match?unwrap=true", ["Authorization: Bearer " + token, "Content-Type: application/json"], "{}")
	while http.get_status() == HTTPClient.STATUS_REQUESTING:
		http.poll(); OS.delay_msec(1)
	var body := PackedByteArray()
	while http.get_status() == HTTPClient.STATUS_BODY:
		http.poll(); body.append_array(http.read_response_body_chunk()); OS.delay_msec(1)
	var d: Variant = JSON.parse_string(body.get_string_from_utf8())
	if typeof(d) != TYPE_DICTIONARY:
		return {"raw": body.get_string_from_utf8()}
	if d.has("ticket"):
		d["ticket"] = "<%d chars>" % str(d["ticket"]).length()
	return d
