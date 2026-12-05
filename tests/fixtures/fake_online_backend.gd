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
var revoked := {} # token -> true
var accounts := {} # device id -> user id
var profiles := {} # user id -> Dictionary
var calls := [] # "auth", "refresh", "rpc:<id>"
var last_vars := {}
var _serial := 0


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
		accounts[device_id] = "user-%d" % accounts.size()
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
			return _ok({"min_client_version": config_min_version, "latest_client_version": "0.5.1",
					"update_url": "", "features": {"google_link": false}, "message": "", "sim_version": 4, "server_time": now})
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
	return fail(404, 5, "RPC function not found")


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
