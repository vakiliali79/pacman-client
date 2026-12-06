extends SceneTree
## Phase 7 run verifier worker (headless):
##   ARENA_HTTP_KEY=... godot --headless --path . -s src/server/verify_main.gd -- \
##     --nakama-url=http://nakama:7350 [--once] [--idle-ms=2000] [--max-runs=N]
## Loop: run_claim (server RPC, Nakama runtime http_key) -> RunVerifier ->
## run_verdict. The key is read from the environment, never from the command
## line (visible to other users of the machine). --once: stop when the queue
## is empty (tests). Exit code 0, or 2 for bad arguments / no server.

const TIMEOUT_MS := 10000

var url := ""
var http_key := ""
var once := false
var idle_ms := 2000
var max_runs := -1
var done := 0
var verified := 0
var rejected := 0
var failures := 0


func _initialize() -> void:
	var args := {}
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	url = args.get("nakama-url", "http://127.0.0.1:7350").trim_suffix("/")
	http_key = OS.get_environment("ARENA_HTTP_KEY")
	once = args.has("once")
	idle_ms = int(args.get("idle-ms", "2000"))
	max_runs = int(args.get("max-runs", "-1"))
	if http_key == "" or not (url.begins_with("http://") or url.begins_with("https://")):
		printerr("verifier: set ARENA_HTTP_KEY and --nakama-url=http(s)://host:port")
		quit(2)
		return
	print("verifier: started (sim version %d, %s)" % [SimVersion.SIM_VERSION, url])
	_loop()


func _loop() -> void:
	while true:
		if max_runs >= 0 and done >= max_runs:
			break
		var r := call_rpc("run_claim", {})
		if not r.ok:
			failures += 1
			printerr("verifier: run_claim failed: %s" % r.error)
			if once and failures >= 3:
				_finish(2)
				return
			OS.delay_msec(mini(idle_ms * failures, 30000))
			continue
		failures = 0
		var run = r.data.get("run")
		if not (run is Dictionary):
			if once:
				break
			OS.delay_msec(idle_ms)
			continue
		_handle(run)
	_finish(0)


func _handle(run: Dictionary) -> void:
	var t0 := Time.get_ticks_msec()
	var bytes := Marshalls.base64_to_raw(str(run.get("replay", "")))
	var v := RunVerifier.new().verify(bytes, int(run.get("bot_skill", -1)))
	var verdict := {"run_id": run.run_id, "attempt": int(run.attempt), "ok": v.ok, "error": v.error,
			"sim_version": v.sim_version}
	if v.ok:
		verdict["result"] = v.result
	var r := call_rpc("run_verdict", verdict)
	done += 1
	if v.ok:
		verified += 1
	else:
		rejected += 1
	print("verifier: run %s %s%s in %d ms%s" % [run.run_id, "verified" if v.ok else "rejected",
			"" if v.ok else " (%s)" % v.error, Time.get_ticks_msec() - t0, "" if r.ok else " — verdict not stored: %s" % r.error])


func _finish(code: int) -> void:
	print("verifier: done, %d runs (%d verified, %d rejected)" % [done, verified, rejected])
	quit(code)


## Blocking server-to-server RPC. Returns {ok, data, error}.
func call_rpc(id: String, body: Dictionary) -> Dictionary:
	var u := url.trim_prefix("http://").trim_prefix("https://")
	var tls := url.begins_with("https://")
	var host := u.get_slice(":", 0)
	var port := int(u.get_slice(":", 1)) if u.contains(":") else (443 if tls else 80)
	var http := HTTPClient.new()
	if http.connect_to_host(host, port, TLSOptions.client() if tls else null) != OK:
		return {"ok": false, "error": "connect"}
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while http.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING]:
		http.poll()
		if Time.get_ticks_msec() > deadline:
			return {"ok": false, "error": "timeout"}
		OS.delay_msec(5)
	if http.get_status() != HTTPClient.STATUS_CONNECTED:
		return {"ok": false, "error": "cannot connect (%d)" % http.get_status()}
	var path := "/v2/rpc/%s?http_key=%s&unwrap=true" % [id, http_key.uri_encode()]
	if http.request(HTTPClient.METHOD_POST, path, ["Content-Type: application/json"], JSON.stringify(body)) != OK:
		return {"ok": false, "error": "request"}
	var out := PackedByteArray()
	while true:
		http.poll()
		var st := http.get_status()
		if st == HTTPClient.STATUS_BODY:
			out.append_array(http.read_response_body_chunk())
		elif st == HTTPClient.STATUS_REQUESTING:
			pass
		else:
			break
		if Time.get_ticks_msec() > deadline:
			return {"ok": false, "error": "timeout"}
		OS.delay_msec(1)
	var code := http.get_response_code()
	var text := out.get_string_from_utf8()
	http.close()
	if code != 200:
		return {"ok": false, "error": "HTTP %d %s" % [code, text.left(200)]}
	var data = OnlineBackend.parse_json(text)
	if not (data is Dictionary):
		return {"ok": false, "error": "bad json"}
	return {"ok": true, "data": data, "error": ""}
