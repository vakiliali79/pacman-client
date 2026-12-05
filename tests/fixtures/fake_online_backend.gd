class_name FakeOnlineBackend
extends OnlineBackend
## In-memory stand-in for the Nakama server (Phase 5.6 tests). Answers
## without suspending, so tests stay synchronous. Mirrors the server rules
## the client relies on: JWT-shaped tokens with "exp"/"uid", session 2 h and
## refresh 30 days, client_version >= min at sign-in and refresh, 401 for
## an expired or revoked session, and the profile/config RPCs.

const TOKEN_TTL := 7200
const REFRESH_TTL := 2592000

var now := 1_800_000_000
var reachable := true
var min_version := "0.5.0"
var config_min_version := "0.5.0"
var latest_version := "0.5.1"
var revoked := {} # token -> true
var accounts := {} # device id -> user id
var profiles := {} # user id -> Dictionary
var calls := [] # "auth", "refresh", "rpc:<id>"
## Phase 7: remote-config switches, and the run / account / friend state.
var features := {"google_link": false}
var runs := {} # run id -> {uid, status, xp, sha}
var replay_shas := {} # sha256 hex -> true
var rate_limited := false
var verdicts := {} # run id -> {status, xp, reason} applied on the next run_status
var transfer_codes := {} # code -> uid
var friends := {} # uid -> {other uid: state}
var last_vars := {}
var _serial := 0
var _users := 0


func clock() -> Callable:
	return func() -> int: return now


func authenticate_device(device_id: String, vars: Dictionary) -> Dictionary:
	calls.append("auth")
	last_vars = vars
	if not reachable:
		return fail(0, -1, "no response")
	var v := _version_error(vars)
	if not v.is_empty():
		return v
	if not accounts.has(device_id):
		_users += 1   # never reused, also after an account is deleted
		accounts[device_id] = "user-%d" % (_users - 1)
	return _tokens(accounts[device_id])


func refresh(refresh_token: String, vars: Dictionary) -> Dictionary:
	calls.append("refresh")
	last_vars = vars
	if not reachable:
		return fail(0, -1, "no response")
	var v := _version_error(vars)
	if not v.is_empty():
		return v
	var c := SessionToken.claims(refresh_token)
	if c.is_empty() or int(c.exp) <= now or revoked.has(refresh_token):
		return fail(401, 16, "Refresh token invalid or expired.")
	return _tokens(str(c.uid))


func rpc(token: String, _refresh_token: String, id: String, payload: String) -> Dictionary:
	calls.append("rpc:" + id)
	if not reachable:
		return fail(0, -1, "no response")
	var c := SessionToken.claims(token)
	if c.is_empty() or int(c.exp) <= now or revoked.has(token):
		return fail(401, 16, "Auth token invalid")
	var uid := str(c.uid)
	match id:
		"config_get":
			return _ok({"min_client_version": config_min_version, "latest_client_version": latest_version,
					"update_url": "", "features": features, "message": "", "sim_version": 4, "server_time": now})
		"profile_get":
			return _ok(_profile(uid))
		"profile_update":
			var d = OnlineBackend.parse_json(payload)
			if not d is Dictionary or d.is_empty():
				return fail(400, 3, "nothing to update")
			if d.has("xp"):
				return fail(400, 3, "bad payload")
			var p := _profile(uid)
			for k in d:
				p[k] = d[k]
			return _ok(p)
	var p7 := _phase7(uid, id, payload)
	if not p7.is_empty():
		return p7
	return fail(404, 5, "RPC function not found")


func _phase7(uid: String, id: String, payload: String) -> Dictionary:
	var d = OnlineBackend.parse_json(payload)
	if not d is Dictionary:
		d = {}
	match id:
		"run_submit":
			var rid := str(d.get("run_id", ""))
			if runs.has(rid):
				return _ok({"run_id": rid, "status": runs[rid].status})
			if rate_limited:
				return fail(429, 8, "rate_limited")
			var bytes := Marshalls.base64_to_raw(str(d.get("replay", "")))
			if bytes.size() < 10 or bytes.slice(0, 4).get_string_from_ascii() != "PARP":
				return fail(400, 3, "replay is not a valid replay file")
			var sha := bytes.slice(0, bytes.size()).hex_encode().sha256_text()
			if replay_shas.has(sha):
				return fail(409, 6, "duplicate_replay")
			replay_shas[sha] = true
			runs[rid] = {"uid": uid, "status": "pending", "xp": 0, "reason": "", "mode": d.get("mode", "")}
			return _ok({"run_id": rid, "status": "pending"})
		"run_status":
			var out := []
			for rid in d.get("run_ids", []):
				if runs.has(rid) and runs[rid].uid == uid:
					if verdicts.has(rid):
						for k in verdicts[rid]:
							runs[rid][k] = verdicts[rid][k]
						verdicts.erase(rid)
					out.append({"run_id": rid, "status": runs[rid].status, "xp_awarded": runs[rid].xp, "reason": runs[rid].reason})
				else:
					out.append({"run_id": rid, "status": "unknown"})
			return _ok({"runs": out})
		"progress_get":
			var xp := 0
			for r in runs.values():
				if r.uid == uid and r.status == "verified":
					xp += int(r.xp)
			return _ok({"account_level": 1 + xp / 100, "xp": xp, "level_xp": 0, "next_level_xp": 100, "xp_today": xp,
					"daily_cap": 1500, "stats": {}, "achievements": [], "pending_runs": 0})
		"account_transfer_create":
			var code := "ABCDE-%05d" % transfer_codes.size()
			transfer_codes[code.replace("-", "")] = uid
			return _ok({"code": code, "ttl_s": 600})
		"account_transfer_claim":
			var c := str(d.get("code", ""))
			if not transfer_codes.has(c):
				return fail(400, 9, "invalid_code")
			var target: String = transfer_codes[c]
			transfer_codes.erase(c)
			for dev in accounts:
				if accounts[dev] == uid:
					accounts[dev] = target
			return _ok({"ok": true, "user_id": target})
		"account_delete":
			if d.get("confirm") != "DELETE":
				return fail(400, 3, "confirm")
			for dev in accounts.keys():
				if accounts[dev] == uid:
					accounts.erase(dev)
			profiles.erase(uid)
			return _ok({"ok": true})
		"friend_list":
			var rows := []
			for other in friends.get(uid, {}):
				rows.append({"user_id": other, "username": "u-" + other, "display_name": "", "state": friends[uid][other]})
			return _ok({"friends": rows, "max": 100})
		"friend_add":
			var name := str(d.get("username", ""))
			if not name.begins_with("u-"):
				return fail(404, 5, "not_found")
			var other := name.trim_prefix("u-")
			friends[uid] = friends.get(uid, {})
			friends[other] = friends.get(other, {})
			if friends[uid].get(other, -1) == 2:
				friends[uid][other] = 0
				friends[other][uid] = 0
			else:
				friends[uid][other] = 1
				friends[other][uid] = 2
			return _ok({"ok": true})
		"friend_remove":
			var other := str(d.get("user_id", ""))
			friends.get(uid, {}).erase(other)
			friends.get(other, {}).erase(uid)
			return _ok({"ok": true})
	return {}


func count(what: String) -> int:
	return calls.count(what)


func _version_error(vars: Dictionary) -> Dictionary:
	var v := str(vars.get(ClientVersion.VAR_NAME, ""))
	if ClientVersion.parse(v).is_empty():
		return fail(400, 9, "client_version is required")
	if ClientVersion.compare(v, min_version) < 0:
		return fail(400, 9, ClientVersion.ERR_UPDATE_REQUIRED)
	return {}


func _profile(uid: String) -> Dictionary:
	if not profiles.has(uid):
		profiles[uid] = {"user_id": uid, "display_name": "", "account_level": 1, "xp": 0, "country": ""}
	return profiles[uid]


func _tokens(uid: String) -> Dictionary:
	_serial += 1 # distinct tokens even within one second
	return {"ok": true, "status": 200, "code": -1, "message": "",
			"token": _jwt({"uid": uid, "exp": now + TOKEN_TTL, "n": _serial}),
			"refresh_token": _jwt({"uid": uid, "exp": now + REFRESH_TTL, "n": _serial})}


static func _jwt(claims: Dictionary) -> String:
	var b64 := func(s: String) -> String:
		return Marshalls.utf8_to_base64(s).replace("+", "-").replace("/", "_").replace("=", "")
	return "%s.%s.sig" % [b64.call('{"alg":"HS256"}'), b64.call(JSON.stringify(claims))]


static func _ok(d: Dictionary) -> Dictionary:
	return {"ok": true, "status": 200, "code": -1, "message": "", "payload": JSON.stringify(d)}
