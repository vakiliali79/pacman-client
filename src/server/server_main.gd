extends SceneTree
## Arena Server entry point (headless):
##   godot --headless --path . -s src/server/server_main.gd -- \
##     --transport=enet|udp|nakama --port=7777 --secret=... --server-id=local-1 \
##     [--nakama-host=127.0.0.1 --nakama-port=7350 --nakama-key=defaultkey] \
##     [--stats-file=path.json] [--stats-every=5] [--max-fps=120]
## Production builds use the "dedicated_server" export preset.

var host: MatchHost
var args := {}
var stats_every_ms := 5000
var last_stats_ms := 0
var stats_file := ""
var started_ms := 0
var backchannel: NakamaBackchannel
var last_hb_ms := -100000
var hb_info := {}
var host_ended_cb: Callable
var draining := false   ## set by SIGTERM-equivalent (--drain-after-s) in Phase 0


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		var kv := a.trim_prefix("--").split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "true"
	Engine.max_fps = int(args.get("max-fps", "120"))
	var kind: String = args.get("transport", "enet")
	var port := int(args.get("port", "7777"))
	var t: NetTransport
	match kind:
		"enet":
			var e := EnetTransport.new()
			var dtls: TLSOptions = EnetTransport.self_signed_server_options() if args.has("dtls") else null
			if e.listen(port, 512, dtls) != OK:
				push_error("listen failed"); quit(2); return
			t = e
		"udp":
			var u := UdpTransport.new()
			if u.listen(port) != OK:
				push_error("listen failed"); quit(2); return
			t = u
		"nakama":
			var n := NakamaSocketTransport.new()
			var nh: String = args.get("nakama-host", "127.0.0.1")
			var np := int(args.get("nakama-port", "7350"))
			var tok := NakamaSocketTransport.authenticate(nh, np, args.get("nakama-key", "defaultkey"), "arena-server-" + args.get("server-id", "local-1"))
			if tok == "" or n.open(nh, np, tok) != OK or not n.wait_open():
				push_error("nakama connect failed"); quit(2); return
			var mid := n.create_match()
			# Publish (match_id, session) for the test harness; in production the
			# Go module stores this in arena.arena_server and puts it in tickets.
			print("NAKAMA_MATCH %s %s" % [mid, n.self_session])
			if args.has("nakama-info-file"):
				FileAccess.open(args["nakama-info-file"], FileAccess.WRITE).store_string("%s %s" % [mid, n.self_session])
			t = n
	host = MatchHost.new(t, args.get("secret", "dev-secret").to_utf8_buffer(), args.get("server-id", "local-1"))
	host.on_match_removed = func(mid: String) -> void:
		if host_ended_cb.is_valid():
			host_ended_cb.call(mid)
	stats_file = args.get("stats-file", "")
	stats_every_ms = int(args.get("stats-every", "5")) * 1000
	started_ms = Time.get_ticks_msec()
	if args.has("register"):
		# Self-registration with Nakama's fleet registry (docs/05 §3).
		backchannel = NakamaBackchannel.new(args.get("nakama-host", "127.0.0.1"), int(args.get("nakama-port", "7350")), args.get("http-key", "defaulthttpkey"))
		hb_info = {"server_id": args.get("server-id", "local-1"), "host": args.get("public-host", "127.0.0.1"), "port": port,
			"region": args.get("region", "local"), "build": Engine.get_version_info()["string"], "sim_version": SimVersion.SIM_VERSION,
			"capacity_slots": int(args.get("capacity-slots", "128"))}
		host_ended_cb = func(mid: String) -> void: backchannel.call_rpc("arena_match_ended", {"match_id": mid})
	print("ARENA_SERVER_READY transport=%s port=%d pid=%d" % [kind, port, OS.get_process_id()])


func _process(_delta: float) -> bool:
	if host == null:
		return true
	host.update()
	var now := Time.get_ticks_msec()
	if backchannel:
		if now - last_hb_ms >= 5000:
			last_hb_ms = now
			var hb := hb_info.duplicate()
			hb["players"] = host.player_count()
			hb["matches"] = host.matches.keys()
			hb["tick_p99_us"] = host.stats()["tick_all_us_p99"]
			hb["draining"] = draining
			backchannel.call_rpc("arena_server_heartbeat", hb)
		backchannel.poll()
	if args.has("drain-after-s") and not draining and now - started_ms > int(args["drain-after-s"]) * 1000:
		draining = true   # stop taking new matches; exit when the last one ends
		host.refuse_new_matches = true
	if draining and host.matches.is_empty():
		print("DRAINED, exiting")
		quit(0)
	if now - last_stats_ms >= stats_every_ms:
		last_stats_ms = now
		var s := host.stats()
		s["uptime_s"] = (now - started_ms) / 1000
		s["static_mem_mb"] = snappedf(OS.get_static_memory_usage() / 1048576.0, 0.1)
		var line := JSON.stringify(s)
		print("STATS " + line)
		if stats_file != "":
			FileAccess.open(stats_file, FileAccess.WRITE).store_string(line)
		host.tick_usec_samples.clear()
	return false
